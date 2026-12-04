while true; do
    echo -e "What are you looking for?"
    echo "0) What is the size of a package?"
    echo "1) What is the size of a package?"
    read output
    if [[ $output == 0 ]] then 
        read -p "Insert the name of the package: " name
        echo "$name"
    else
        echo "Not an option!"
        continue
    fi
    read -n 1 -p "Press any key to continue, q to quit" output
    if [[ $output == "q" ]] then 
        exit 0
    fi
    clear
done